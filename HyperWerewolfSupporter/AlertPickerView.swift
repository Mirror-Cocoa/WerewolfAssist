//
//  AlertPickerView.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2018/12/25.
//  Copyright © 2018年 mycompany. All rights reserved.
//

import UIKit


class AlertPickerView: UIView {
    var pickerView: UIPickerView!
    var pickerToolbar: UIToolbar!
    var toolbarItems: [UIBarItem]!
    var items:Array<String>!
    let heightOfPickerView:CGFloat = 216
    let heightOfToolbar:CGFloat = 44
    var backgroundColorOfPickerView  = UIColor.white
    var backgroundColorOfToolbar = UIColor.white
    var textColorOfToolbar = UIColor.black
    
    weak var delegate: AlertPickerViewDelegate? {
        didSet {
            pickerView.delegate = delegate
        }
    }
    weak var dataSource: AlertPickerViewDataSource? {
        didSet {
            pickerView.dataSource = dataSource
        }
    }
    private var isHiding = false
    
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        initFunc()
    }
    required init(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)!
        initFunc()
//        println("initfunc")
    }
    
    private func initFunc() {
        let screenSize = UIScreen.main.bounds.size
        self.backgroundColor = UIColor.black
        
        pickerToolbar = UIToolbar()
        pickerView = UIPickerView()
        toolbarItems = []
        
        pickerToolbar.isTranslucent = false
        pickerView.showsSelectionIndicator = true
        pickerView.backgroundColor = self.backgroundColorOfPickerView
        
        
        self.frame = CGRect(x:0, y:screenSize.height, width:screenSize.width, height:self.heightOfPickerView + self.heightOfToolbar)
        
        //pickerToolbar
        pickerToolbar.frame = CGRect(x:0, y:0, width:screenSize.width, height:self.heightOfToolbar)
        pickerToolbar.barTintColor = self.backgroundColorOfPickerView
        
        //pickerView
        pickerView.frame = CGRect(x:0,y:self.heightOfToolbar, width:screenSize.width, height:self.heightOfPickerView)
        pickerView.backgroundColor = self.backgroundColorOfPickerView
        
        
        let space = UIBarButtonItem(barButtonSystemItem: UIBarButtonItem.SystemItem.fixedSpace, target: nil, action: nil)
        space.width = 12
        
        let cancelItem = UIBarButtonItem(barButtonSystemItem: UIBarButtonItem.SystemItem.cancel, target: self, action: #selector(cancelPicker(sender:)))
        let flexSpaceItem = UIBarButtonItem(barButtonSystemItem: UIBarButtonItem.SystemItem.flexibleSpace, target: self, action: nil)
        
        let doneButtonItem = UIBarButtonItem(barButtonSystemItem: UIBarButtonItem.SystemItem.done, target: self, action: #selector(endPicker(sender:)))
        
        toolbarItems! += [space, cancelItem, flexSpaceItem, doneButtonItem, space]
        pickerToolbar.setItems(toolbarItems as? [UIBarButtonItem], animated: false)
        pickerToolbar.tintColor = self.textColorOfToolbar
        pickerToolbar.barTintColor = self.backgroundColorOfToolbar
        
        
        self.addSubview(pickerToolbar)
        self.addSubview(pickerView)
    }
    func showPicker() {
        guard let parent = superview else { return }
        let width = parent.bounds.width
        let height = heightOfToolbar + heightOfPickerView
        frame = CGRect(x: 0, y: parent.bounds.height, width: width, height: height)
        pickerToolbar.frame = CGRect(x: 0, y: 0, width: width, height: heightOfToolbar)
        pickerView.frame = CGRect(x: 0, y: heightOfToolbar, width: width, height: heightOfPickerView)
        pickerView.reloadAllComponents()
        delegate?.pickerViewWillShow?(pickerView: pickerView)
        dataSource?.pickerViewWillShow?(pickerView: pickerView)
        UIView.animate(withDuration: 0.2, animations: {
            self.frame.origin.y = parent.bounds.height - height
        }) { _ in
            guard !self.isHiding else { return }
            self.delegate?.pickerViewDidSHow?(pickerView: self.pickerView)
            self.dataSource?.pickerViewDidSHow?(pickerView: self.pickerView)
        }
    }

    @objc func cancelPicker(sender: AnyObject) {
        guard !isHiding else { return }
        hidePicker()
    }

    @objc func endPicker(sender: AnyObject) {
        guard !isHiding else { return }
        let numbers = (0..<pickerView.numberOfComponents).map {
            pickerView.selectedRow(inComponent: $0)
        }
        delegate?.pickerView?(pickerView: pickerView, didSelect: numbers)
        hidePicker()
    }

    private func hidePicker() {
        isHiding = true
        isUserInteractionEnabled = false
        delegate?.pickerViewWillHide?(pickerView: pickerView)
        UIView.animate(withDuration: 0.2, animations: {
            self.frame.origin.y = self.superview?.bounds.height ?? self.frame.maxY
        }) { _ in
            self.removeFromSuperview()
            self.delegate?.pickerViewDidHide?(pickerView: self.pickerView)
        }
    }

}

@objc
protocol AlertPickerViewDelegate: UIPickerViewDelegate {
    @objc optional func pickerView(pickerView: UIPickerView, didSelect numbers: [Int])
    @objc optional func pickerViewDidSHow(pickerView: UIPickerView)
    @objc optional func pickerViewDidHide(pickerView: UIPickerView)
    @objc optional func pickerViewWillHide(pickerView: UIPickerView)
    @objc optional func pickerViewWillShow(pickerView: UIPickerView)
    @objc optional func pickerViewDidShow(pickerView: UIPickerView)
    
}

@objc
protocol AlertPickerViewDataSource: UIPickerViewDataSource {
    @objc optional func pickerView(pickerView: UIPickerView, didSelect numbers: [Int])
    @objc optional func pickerViewDidSHow(pickerView: UIPickerView)
    @objc optional func pickerViewDidHide(pickerView: UIPickerView)
    @objc optional func pickerViewWillHide(pickerView: UIPickerView)
    @objc optional func pickerViewWillShow(pickerView: UIPickerView)
    @objc optional func pickerViewDidShow(pickerView: UIPickerView)
    
}
